extends RefCounted
## The models corresponding to the viewer's scene, people and vehicle rows.
## Keep material images beside each GLB so a directory can move as a unit.

const Glb := preload("res://tools/engine-experiment/model_glb.gd")
const FenceModels := preload("res://tools/engine-experiment/model_fences.gd")
const PROPS := ["bollard", "bench", "bin", "lamp", "parasol", "planter", "table"]
const PAINT := {Tex.S_SIGN: "signs.png", Tex.S_SIGN2: "signs_2.png", Tex.S_STRATA: "strata.png"}

var _folder := ""
var _id := ""
var _images := {}
var _models := 0


func write(root: String) -> bool:
	for group: String in ["people", "environment", "buildings"]:
		_folder = root.path_join(group)
		var error := DirAccess.make_dir_recursive_absolute(_folder)
		if error != OK:
			printerr("Cannot create ", _folder, ": ", error_string(error))
			return false
		match group:
			"people":
				if not _people():
					return false
			"environment":
				if not _environment():
					return false
			"buildings":
				if not _buildings():
					return false
	print("MODEL EXPORT models=%d images=%d" % [_models, _images.size()])
	return true


func _people() -> bool:
	var meshes := Person.meshes()
	if meshes.size() != Person.TYPES.size() or not _png("palette.png", Person.palette().get_image()):
		return false
	for i in meshes.size():
		if not _model(str(i), meshes[i]):
			return false
	return true


func _buildings() -> bool:
	var rows: Array[Dictionary] = []
	for theme: String in VenueDesign.THEMES:
		for key: String in Game.BUILDINGS:
			if theme != VenueDesign.DEFAULT and not VenueDesign.themed(key):
				continue
			# shared_model needs only the type, footprint and theme. setup would
			# also put it in a live park, hire staff and query the ground.
			var building := Building.new()
			building.type = key
			building.food_theme = theme
			building.data = Game.BUILDINGS[key]
			var lot: Vector2i = building.data["size"]
			building.size = lot
			var mesh := building.shared_model()
			building.free()
			var name := key if theme == VenueDesign.DEFAULT else VenueDesign.art_key(key, theme)
			if not _model(name, mesh):
				return false
			# Same unrotated lot and height as park_scenery.gd. An alternate
			# venue has the same variant byte but a distinct roof height.
			var row := {"id": key, "variant": key.hash() & 255, "width": lot.x * Game.CELL,
				"depth": lot.y * Game.CELL, "height": mesh.get_aabb().end.y}
			if theme != VenueDesign.DEFAULT:
				row["theme"] = theme
			rows.append(row)
	var json := JSON.stringify(rows, "\t", true, true) + "\n"
	return Glb.write_file(_folder.path_join("index.json"), json.to_utf8_buffer())


func _environment() -> bool:
	for key in ParkVisuals.TREE_KEYS:
		if not _model(key, ParkArt.mesh(key)):
			return false
	for key: String in PROPS:
		if not _model(key, ParkArt.mesh(key)):
			return false
	for key in Livestock.KINDS:
		if not _model(key, load("res://assets/environment/%s.res" % key) as ArrayMesh):
			return false
	# A representative rock of each shape, at unit width. SCN1 already
	# includes the yaw and width, so undo both from the chosen cell.
	var cell := Vector2i.ZERO
	var yaw := Terrain._hash01(1, 7) * TAU
	for shape in Rocks.SHAPES:
		var rock := MeshBuilder.new()
		Rocks.add(rock, Rocks.code(shape, 0), cell, Vector3.ZERO)
		var basis := Basis(Vector3.UP, -yaw).scaled(Vector3.ONE / Rocks.width(0))
		if not _model("rock_%d" % shape, rock.commit(), Transform3D(basis, Vector3.ZERO)):
			return false
	var fences := FenceModels.build()
	if fences.is_empty():
		return false
	for key: String in fences:
		if not _model(key, fences[key]):
			return false
	for key: String in Gates.LEAF:
		var spec: Dictionary = Gates.LEAF[key]
		var leaf := Gates.leaf_mesh(spec.model) as ArrayMesh
		var size := leaf.get_aabb().size
		var scale := Vector3((Game.CELL - Gates.LEAF_GAP) / size.x, spec.height / size.y, 1.0)
		if not _model(spec.model, leaf, Transform3D(Basis.from_scale(scale), Vector3.ZERO)):
			return false
	return _fleet()


func _fleet() -> bool:
	for key: String in WheelSet.FIT:
		var body: ArrayMesh
		if key in ["tour", "bus"]:
			body = RideModels.vehicle(key == "bus")
		else:
			var shell := MeshBuilder.new()
			# Vehicle._model applies this tint before adding the seated driver.
			shell.add_art(key, Transform3D.IDENTITY, Color(0.74, 0.8, 0.7) if key == "old_truck" else Color.WHITE)
			body = shell.commit()
		var glb := Glb.new()
		_id = key
		if not _append(glb, body):
			return false
		if key == "bus":
			for end: float in [-1.0, 1.0]:
				var hinge := Transform3D(Basis(), RideModels.door_hinge(end))
				if not _append(glb, RideModels.shuttle_leaf(end), hinge):
					return false
		if not _save(glb):
			return false
	Balloon._build_meshes()
	if not _model("balloon", Balloon._mesh):
		return false
	# Include the two rotors in their parked pose.
	_id = "helicopter"
	var aircraft := Rotorcraft.new()
	aircraft._build_model()
	var assembled := Glb.new()
	for part: MeshInstance3D in aircraft.get_children():
		if not _append(assembled, part.mesh as ArrayMesh, part.transform):
			aircraft.free()
			return false
	aircraft.free()
	return _save(assembled)


func _model(key: String, mesh: ArrayMesh, xf := Transform3D.IDENTITY) -> bool:
	_id = key
	var glb := Glb.new()
	return _append(glb, mesh, xf) and _save(glb)


func _save(glb: Glb) -> bool:
	if not glb.save(_folder.path_join(_id + ".glb")):
		return false
	_models += 1
	return true


func _append(glb: Glb, mesh: ArrayMesh, xf := Transform3D.IDENTITY) -> bool:
	if mesh == null or mesh.get_surface_count() == 0:
		printerr("Missing mesh for ", _id)
		return false
	for i in mesh.get_surface_count():
		var mat := mesh.surface_get_material(i) as ShaderMaterial
		if mat == null or mat.shader == null or mesh.surface_get_primitive_type(i) != Mesh.PRIMITIVE_TRIANGLES:
			printerr("Unsupported surface ", i, " in ", _id)
			return false
		var arrays := mesh.surface_get_arrays(i)
		if xf != Transform3D.IDENTITY:
			var normal_basis := xf.basis.inverse().transposed()
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			for j in normals.size():
				normals[j] = (normal_basis * normals[j]).normalized()
			arrays[Mesh.ARRAY_VERTEX] = xf * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			arrays[Mesh.ARRAY_NORMAL] = normals
		if not _surface(glb, arrays, mat):
			printerr("Could not convert ", _id, " surface ", i, " (", mat.shader.resource_path, ")")
			return false
	return true


func _surface(glb: Glb, arrays: Array, mat: ShaderMaterial) -> bool:
	var shader := mat.shader.resource_path.get_file().get_basename()
	if shader == "world":
		return _world(glb, arrays)
	var pbr := {"metallicFactor": 0.0, "roughnessFactor": 0.86}
	var material := {"pbrMetallicRoughness": pbr, "doubleSided": true}
	if shader == "park_glazing":
		# The glass shader has no UVs. Keep its faint, head-on tint.
		var uv := PackedVector2Array()
		uv.resize(arrays[Mesh.ARRAY_VERTEX].size())
		arrays[Mesh.ARRAY_TEX_UV] = uv
		pbr.baseColorFactor = [0.4, 0.55, 0.57, 0.1]
		pbr.roughnessFactor = 0.34
		material["alphaMode"] = "BLEND"
		return glb.add_surface(arrays, material)
	var albedo := mat.get_shader_parameter("albedo_tex") as Texture2D
	if albedo == null:
		printerr("Missing albedo for ", _id)
		return false
	var uri := albedo.resource_path.get_file().get_basename() + ".png"
	match shader:
		"person":
			uri = _id + ".png"
			var mask := mat.get_shader_parameter("skin_mask") as Texture2D
			var mask_uri := _id + "_mask.png"
			if mask == null or not _png(mask_uri, mask.get_image()):
				return false
			material["extras"] = {"skin_mask": mask_uri, "palette": "palette.png",
				"mid_z": mat.get_shader_parameter("mid_z"), "arm_x": mat.get_shader_parameter("arm_x")}
			pbr.roughnessFactor = 0.82
		"livestock":
			var shoulder: Vector2 = mat.get_shader_parameter("shoulder")
			material["extras"] = {"hip": mat.get_shader_parameter("hip"), "shoulder": [shoulder.x, shoulder.y]}
			pbr.roughnessFactor = 0.9
		"environment_foliage":
			material["alphaMode"] = "MASK"
			material["alphaCutoff"] = 0.42
		"environment_art":
			material["extras"] = {"park_finish": mat.get_shader_parameter("park_finish")}
		"rifle":  # The bollard shares the small prop material.
			pbr.roughnessFactor = 0.55
		_:
			printerr("Unknown shader ", shader)
			return false
	if not _images.has(_folder.path_join(uri)) and not _png(uri, albedo.get_image()):
		return false
	return glb.add_surface(arrays, material, uri)


# MeshBuilder encodes the layer and orientation in UV. Convert it the same
# way as world_surface.gdshaderinc and retain the original pair in UV2.
static func _world_uv(p: Vector3, normal: Vector3, tag: Vector2) -> Vector2:
	var layer := roundi(tag.x)
	if layer >= Tex.S_SIGN:
		return Vector2((tag.x - layer) / 0.98 + 0.5, tag.y)
	var uv := Vector2(p.x, p.y)
	if normal.y > 0.55:
		uv = Vector2(p.z, p.x)
	elif normal.x > normal.z:
		uv = Vector2(p.z, p.y)
	return (Vector2(uv.y, uv.x) if tag.y > 0.5 else uv) * 0.5


# The untextured parts use Low detail's vertex colors. Keep the painted
# faces separate so the sign atlas never bleeds onto the surrounding wood.
func _world(glb: Glb, arrays: Array) -> bool:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var tags: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var order: PackedInt32Array
	if arrays[Mesh.ARRAY_INDEX] == null:
		order = PackedInt32Array(range(vertices.size()))
	else:
		order = arrays[Mesh.ARRAY_INDEX]
	if order.is_empty() or order.size() % 3 != 0 or tags.size() != vertices.size():
		printerr("Missing triangle or material data in ", _id)
		return false
	var parts := {}
	for start in range(0, order.size(), 3):
		var layer := roundi(tags[order[start]].x)
		var key := layer if PAINT.has(layer) or layer == Tex.S_GLASS else Tex.S_PLAIN
		if not parts.has(key):
			parts[key] = MeshBuilder.TexturedSurface.new()
		var part: MeshBuilder.TexturedSurface = parts[key]
		var normal := normals[order[start]].abs()
		for corner in 3:
			var i := order[start + corner]
			part.positions.append(vertices[i])
			part.normals.append(normals[i])
			part.colors.append(colors[i])
			part.uv.append(_world_uv(vertices[i], normal, tags[i]))
			part.uv2.append(tags[i])
	for layer: int in parts:
		var part: MeshBuilder.TexturedSurface = parts[layer]
		var surface := []
		surface.resize(Mesh.ARRAY_MAX)
		surface[Mesh.ARRAY_VERTEX] = part.positions
		surface[Mesh.ARRAY_NORMAL] = part.normals
		surface[Mesh.ARRAY_COLOR] = part.colors
		surface[Mesh.ARRAY_TEX_UV] = part.uv
		surface[Mesh.ARRAY_TEX_UV2] = part.uv2
		var pbr := {"metallicFactor": 0.0, "roughnessFactor": 0.85}
		var uri: String = PAINT.get(layer, "")
		if uri.is_empty():
			var tint := 0.35 if layer == Tex.S_GLASS else 1.0
			pbr["baseColorFactor"] = [tint, tint, tint, 1.0]
			if layer == Tex.S_GLASS:
				pbr.roughnessFactor = 0.08
		elif not _images.has(_folder.path_join(uri)) and not _paint(uri, layer):
			return false
		if not glb.add_surface(surface, {"pbrMetallicRoughness": pbr}, uri, layer == Tex.S_STRATA):
			return false
	return true


# The headless renderer cannot read back Texture2DArray. Use Tex's painters
# directly for the two sign atlases and the repeating stone grain.
func _paint(uri: String, layer: int) -> bool:
	var side := Tex.SURFACE_SIZE
	var pixels := PackedByteArray()
	pixels.resize(side * side)
	if layer == Tex.S_STRATA:
		Tex._strata(pixels, side)
		for i in pixels.size():
			pixels[i] = mini(255, pixels[i] * 2)
	else:
		var second := pixels.duplicate()
		Tex._paint_signs(pixels, second)
		if layer == Tex.S_SIGN2:
			pixels = second
	return _png(uri, Image.create_from_data(side, side, false, Image.FORMAT_L8, pixels))


func _png(uri: String, image: Image) -> bool:
	var path := _folder.path_join(uri)
	if image == null or image.is_empty() or (image.is_compressed() and image.decompress() != OK):
		printerr("No image data for ", path)
		return false
	image.clear_mipmaps()
	if image.get_format() not in [Image.FORMAT_RGB8, Image.FORMAT_RGBA8]:
		image.convert(Image.FORMAT_RGB8)
	var size := image.get_size()
	var longest := maxi(size.x, size.y)
	# Keep the resort, giant trees and shared furniture atlas larger.
	var limit := 1024 if longest > 1024 else 512
	if longest > limit:
		image.resize(roundi(size.x * float(limit) / longest), roundi(size.y * float(limit) / longest),
			Image.INTERPOLATE_LANCZOS)
	if not Glb.write_file(path, image.save_png_to_buffer()):
		return false
	_images[path] = true
	return true
