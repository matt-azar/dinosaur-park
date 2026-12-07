class_name Looks
extends RefCounted
## The game's few shared materials, built once from the shaders in res://shaders.
## Their textures are painted in code by Tex. Buildings, vehicles, fences and
## people use world(); dinosaurs, trees, ground clutter, terrain, water and
## the sky have their own.

static var _cache := {}


static func _mat(name: String) -> ShaderMaterial:
	if not _cache.has(name):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % name)
		m.set_shader_parameter("noise_tex", Tex.clouds())
		match name:
			"world":
				m.set_shader_parameter("surface_tex", Tex.surface())
			"skin":
				m.set_shader_parameter("scale_tex", Tex.scales()[0])
				m.set_shader_parameter("scale_normal", Tex.scales()[1])
			"tree", "grass":
				m.set_shader_parameter("foliage_tex", Tex.foliage())
			"terrain":
				m.set_shader_parameter("ground_tex", Tex.ground())
			"person":
				m.set_shader_parameter("palette", Person.palette())
			"water":
				m.set_shader_parameter("ripple_tex", Tex.water_normal())
		_cache[name] = m
	return _cache[name]


## Buildings, vehicles, fences, people: vertex colour times a surface texture.
static func world() -> ShaderMaterial:
	return _mat("world")


## Guests and staff: palette colours and walking limbs.
static func person() -> ShaderMaterial:
	return _mat("person")


## Dinosaur hide.
static func skin() -> ShaderMaterial:
	return _mat("skin")


static func tree() -> ShaderMaterial:
	return _mat("tree")


## The same shader for the simple far-away trees (see ParkVisuals._far_mesh).
static func tree_far() -> ShaderMaterial:
	if not _cache.has("tree_far"):
		var m := tree().duplicate() as ShaderMaterial
		m.set_shader_parameter("lod_kinds", 1.0)
		_cache["tree_far"] = m
	return _cache["tree_far"]


static func grass() -> ShaderMaterial:
	return _mat("grass")


static func terrain() -> ShaderMaterial:
	return _mat("terrain")


static func water() -> ShaderMaterial:
	return _mat("water")


static func sky() -> ShaderMaterial:
	return _mat("sky")


static func birds() -> ShaderMaterial:
	return _mat("birds")


## Unshaded, vertex-coloured and see-through: blob shadows, dust, spray.
static func soft() -> StandardMaterial3D:
	if not _cache.has("soft"):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.vertex_color_is_srgb = true
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_cache["soft"] = m
	return _cache["soft"]


## Like soft(), but the per-instance MultiMesh colour tints it (particles).
static func soft_instanced() -> StandardMaterial3D:
	if not _cache.has("soft_i"):
		var m := soft().duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = true
		_cache["soft_i"] = m
	return _cache["soft_i"]
