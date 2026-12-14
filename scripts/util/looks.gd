class_name Looks
extends RefCounted
## Shared shader materials. Terrain and surface patterns come from Tex.
## Ground detail uses Tex.foliage(). Trees use the environment atlases.

static var _cache := {}


# Ground texture samples are still sRGB when these colors are mixed in.
static func _rgb(color: Color) -> Vector3:
	return Vector3(color.r, color.g, color.b)


static func _mat(name: String) -> ShaderMaterial:
	if not _cache.has(name):
		var m := ShaderMaterial.new()
		m.shader = load("res://shaders/%s.gdshader" % name)
		m.set_shader_parameter("noise_tex", Tex.clouds())
		if name == "terrain" or name == "grass":
			m.set_shader_parameter("grass_leaf", _rgb(Palette.LEAF))
			m.set_shader_parameter("dry_grass", _rgb(Palette.DRY_GRASS))
		match name:
			"world":
				m.set_shader_parameter("surface_tex", Tex.surface())
			"skin":
				m.set_shader_parameter("scale_tex", Tex.scales()[0])
				m.set_shader_parameter("scale_normal", Tex.scales()[1])
			"tree":
				m.set_shader_parameter("views_tex", load("res://assets/environment/forest_views.png"))
				m.set_shader_parameter("normals_tex", load("res://assets/environment/forest_normals.jpg"))
			"grass":
				m.set_shader_parameter("foliage_tex", Tex.foliage())
			"terrain":
				m.set_shader_parameter("ground_tex", Tex.ground())
				m.set_shader_parameter("road_paint", _rgb(Palette.ROAD_PAINT))
				m.set_shader_parameter("gravel", _rgb(Palette.GRAVEL))
				m.set_shader_parameter("limestone", _rgb(Palette.LIMESTONE))
			"water":
				m.set_shader_parameter("ripple_tex", Tex.water_normal())
				m.set_shader_parameter("shallow_col", Palette.SHALLOWS)
				m.set_shader_parameter("deep_col", Palette.DEEP)
				m.set_shader_parameter("foam_col", Palette.FOAM)
		_cache[name] = m
	return _cache[name]


## Buildings, vehicles, fences, people: vertex color times a surface texture.
static func world() -> ShaderMaterial:
	return _mat("world")


static func architecture() -> ShaderMaterial:
	if not _cache.has("architecture"):
		var mat := world().duplicate() as ShaderMaterial
		mat.set_shader_parameter("architecture", true)
		_cache["architecture"] = mat
	return _cache["architecture"]


## Eye-level surfaces use the same textures, with shallower relief in close-up.
static func interior() -> ShaderMaterial:
	if not _cache.has("interior"):
		var mat := world().duplicate() as ShaderMaterial
		mat.set_shader_parameter("interior", true)
		_cache["interior"] = mat
	return _cache["interior"]


## Under the ground (a dome's tunnel): lamp light, the same day and night.
static func underground() -> ShaderMaterial:
	if not _cache.has("underground"):
		var mat := interior().duplicate() as ShaderMaterial
		mat.set_shader_parameter("lamp_lit", true)
		_cache["underground"] = mat
	return _cache["underground"]


## Dinosaur hide.
static func skin() -> ShaderMaterial:
	return _mat("skin")


static func tree_far() -> ShaderMaterial:
	return _mat("tree")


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


## Unshaded, vertex-colored and see-through: blob shadows, dust, spray.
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


## Like soft(), but the per-instance MultiMesh color tints it (particles).
static func soft_instanced() -> StandardMaterial3D:
	if not _cache.has("soft_i"):
		var m := soft().duplicate() as StandardMaterial3D
		m.vertex_color_use_as_albedo = true
		_cache["soft_i"] = m
	return _cache["soft_i"]
